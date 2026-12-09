module ParticipantLists
  # LA SOUS-PAGE « BILAN » DE L'OUTIL FORMATION (#1017, ISC-854/855).
  #
  # Le bilan financier d'une formation n'existait qu'en vue transversale, dans la
  # lentille Academio, derrière le grant `academio` — et les dépenses ne se
  # lisaient que dans Administratio, derrière le sien. Mohammad, qui coordonne les
  # formations, peut n'avoir NI L'UN NI L'AUTRE et doit pourtant savoir, dans sa
  # fonction, si SA formation est rentable.
  #
  # Règle Michael du 2026-09-01 (epic #1013) : ce qu'un coordinateur doit voir
  # dans sa fonction se lit depuis l'outil, PAR APPARTENANCE AU PROJET, sans grant
  # de lentille. La garde est donc celle de la spine — `visible_recording!` :
  # appartenance au projet, isolation de hub, un 404 pour tout le reste.
  #
  # LECTURE PURE. Aucune saisie financière ici : Administratio garde les gestes
  # (saisir une dépense, une recette, rapprocher). La vue ne propose le lien vers
  # Administratio qu'à qui porte le grant — jamais un lien mort, jamais un 403.
  class FinancesController < ApplicationController
    include VersEcranReact

    before_action :require_hub

    def show
      @list = visible_recording!("ParticipantList", params[:participant_list_id])
      @activity = @list.bucket
      # Le Bilan n'a de sens que pour une FORMATION : un outil `participant_list`
      # posé sur un cercle n'a ni inscriptions payantes ni recettes rattachées.
      raise ActiveRecord::RecordNotFound unless @activity.academy?

      vers_ecran_react(@list, "finances")
    end
  end
end
