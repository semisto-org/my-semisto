module Academio
  # Semisto Experience : le calendrier des dates ouvertes aux formateur·rices,
  # tel que l'écran « Academy › Experience » le montre (v1
  # `Academio::ExperienceSlotsController#index`, v2 `/app/academy/experience`).
  # Les deux écrans lisent ici l'année montrée d'office, les années proposées et
  # le modèle d'une date à ouvrir.
  class ExperienceCalendrier
    attr_reader :hub, :annee

    def initialize(hub:, annee: nil)
      @hub = hub
      @annee = (annee.presence || annee_d_office).to_i
    end

    def types = hub.training_types.where(experience: true).order(:name)
    def lieux = hub.training_locations.order(:name)

    def dates
      @dates ||= hub.experience_slots.in_year(annee).chronological
                    .includes(:training_location, :training_type, :project).to_a
    end

    # Les propositions à examiner, par date.
    def propositions
      @propositions ||= hub.experience_proposals.where(status: "submitted", experience_slot_id: dates.map(&:id))
                           .group(:experience_slot_id).count
    end

    # Les années qui portent des dates, plus l'année en cours et la suivante.
    def annees
      faites = hub.experience_slots.pluck(Arel.sql("DISTINCT EXTRACT(YEAR FROM date)::int"))
      (faites + [ Date.current.year, Date.current.year + 1, annee ]).uniq.sort
    end

    # Ouvrir d'un geste les deuxièmes samedis : seulement pour l'année en cours
    # et les suivantes.
    def deuxiemes_samedis? = annee >= Date.current.year

    # Le formulaire d'ouverture reprend le lieu, les heures et le type de la
    # dernière date ouverte : on ouvre souvent douze dates d'affilée au même
    # endroit. Le lieu d'office est les Jardins d'ici, et la date proposée le
    # prochain deuxième samedi libre (test du 2026-10-12).
    def modele
      derniere = hub.experience_slots.order(:created_at).last
      hub.experience_slots.new(
        training_type_id: derniere&.training_type_id || types.first&.id,
        training_location_id: ExperienceSlot.default_location(hub)&.id || derniere&.training_location_id,
        start_time: derniere&.start_time || "09:30", end_time: derniere&.end_time || "15:30",
        date: prochain_deuxieme_samedi_libre
      )
    end

    private

    # L'année montrée d'office : celle de la prochaine date ouverte, sinon l'année en cours.
    def annee_d_office
      hub.experience_slots.upcoming.minimum(:date)&.year || Date.current.year
    end

    def prochain_deuxieme_samedi_libre
      prises = hub.experience_slots.upcoming.pluck(:date).to_set
      mois = Date.current.beginning_of_month
      24.times do
        date = ExperienceSlot.second_saturday(mois.year, mois.month)
        return date if ExperienceSlot.openable?(date) && !prises.include?(date)

        mois = mois.next_month
      end
      nil
    end
  end
end
