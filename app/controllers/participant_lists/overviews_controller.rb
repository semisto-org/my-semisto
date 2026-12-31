module ParticipantLists
  # L'ONGLET « APERÇU » D'UNE SESSION (refonte, étape 6 — 2026-10-16).
  #
  # Le premier onglet de la session (design « Périmètre de Terranova », écran 2,
  # inspiré de Luma) : la fiche de la session, chaque champ modifiable sur place
  # comme Mohammad le demandait, les séances, la note du coordinateur, et les
  # e-mails qui partiront tout seuls.
  #
  # LECTURE ICI, ÉCRITURE AILLEURS : chaque champ de la fiche écrit par la porte
  # qui existe déjà, `TrainingsController#update`, avec `return_to=apercu` pour
  # revenir ici. Il n'y a pas deux chemins pour modifier une session.
  #
  # Porte Projecto, gardée par la visibilité du recording — aucun grant.
  class OverviewsController < ApplicationController
    include ToReactScreen

    before_action :require_hub

    def show
      @list = visible_recording!("ParticipantList", params[:participant_list_id])
      raise ActiveRecord::RecordNotFound unless @list.bucket.academy?

      to_react_screen(@list, "overview")
    end
  end
end
