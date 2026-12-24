require "csv"

module ParticipantLists
  # LA SOUS-PAGE « RÉPONSES » DE L'OUTIL FORMATION (2026-10-09).
  #
  # Certaines activités posent une question libre au formulaire d'inscription
  # (réglée sur le type d'activité, ex. « Quel est ton profil professionnel, en
  # 2 phrases ? »). Ici on lit toutes les réponses d'un coup, et on les exporte
  # en CSV pour les partager avec les formateurs.
  #
  # Porte Projecto, gardée par la visibilité du recording (`visible_recording!`),
  # comme les autres sous-pages : aucun grant. LECTURE PURE.
  class AnswersController < ApplicationController
    include VersEcranReact

    before_action :require_hub

    def show
      @list = visible_recording!("ParticipantList", params[:participant_list_id])
      @activity = @list.bucket
      raise ActiveRecord::RecordNotFound unless @activity.academy?

      respond_to do |format|
        format.html { vers_ecran_react(@list, "reponses") }
        format.csv do
          # Les annulé·e·s ne comptent pas : on lit les réponses de qui vient.
          @participant_recs = @list.children.where(recordable_type: "Participant").active
                                   .includes(recordable: :contact).order(:created_at).to_a
                                   .reject { |rec| rec.recordable.status == "cancelled" }
          send_data csv, type: "text/csv; charset=utf-8",
            filename: "reponses-#{@activity.name.parameterize}.csv"
        end
      end
    end

    private

    # BOM UTF-8 + point-virgule : Excel en français ouvre le fichier tel quel,
    # accents compris.
    def csv
      headers = %w[name email phone status registered_on question answer referral].map { |k| t("training.answers.csv.#{k}") }
      "﻿" + CSV.generate(col_sep: ";") do |rows|
        rows << headers
        @participant_recs.each do |rec|
          pa = rec.recordable
          cells = [ pa.contact.display_name, pa.contact.email, pa.contact.phone,
                    t("academio.participant_status.#{pa.status}", default: pa.status),
                    I18n.l(rec.created_at.to_date), pa.registration_question, pa.registration_answer,
                    pa.referral_labels.to_a.join(" | ") ]
          # Du texte venu d'un formulaire public : jamais une formule dans le tableur.
          rows << cells.map { |cell| CelluleCsv.sans_formule(cell) }
        end
      end
    end
  end
end
