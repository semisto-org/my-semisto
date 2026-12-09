module MySemisto
  # 2026-11-04 — FOOD FOREST HEROES, étape 6 : « Mon parcours ». Le niveau (la
  # présence et les missions vécues, jamais les heures), les badges gagnés et
  # ceux qui restent à semer, le compteur des mois où l'on a semé. Page
  # personnelle : rien n'en sort vers l'annuaire.
  class HeroJourneyController < BaseController
    before_action :require_asbl_member!

    def show
      return if redirige_vers_react

      @journey = HeroJourney.new(current_member)
      @journey.award_due! unless impersonating?
      @badges = current_member.member_badges.index_by(&:key)
      @assignments = @journey.lived_assignments.sort_by { _1.engagement_accepted_at }.reverse
      # Étape 7 — les écussons des missions vécues, à collectionner.
      @crests = Mission.where(id: @assignments.map(&:mission_id)).with_attached_crest.select { _1.crest.attached? }
    end
  end
end
