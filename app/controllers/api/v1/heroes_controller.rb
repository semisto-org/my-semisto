module Api
  module V1
    # 2026-11-04 — Food Forest Heroes, étape 10 (ISC-1611) : MON parcours de
    # Hero par jeton, le sien seulement. Le niveau (la présence et les missions
    # vécues, jamais les heures), les badges, le compteur des mois où l'on a
    # semé, et « Mon positionnement » (lu, et réécrit par PATCH).
    class HeroesController < BaseController
      before_action :set_member
      before_action -> { require_scope!(:projecto) }, only: :positioning

      def show
        render json: { heroes: heroes_json }
      end

      # Mêmes champs que l'écran : path, chantiers (3 au plus), time, duration,
      # location, profession, attracted, contributions, message, et
      # hero_alerts (booléen) pour les e-mails des missions de ses chantiers.
      def positioning
        profile = HeroProfile.new(@member)
        merged = profile_json(profile).except(:complete, :hero_alerts).merge(params.permit(:path, :time, :duration, *HeroProfile::TEXTS, chantiers: []).to_h.symbolize_keys)
        unless profile.assign(merged.with_indifferent_access)
          return render_error("too_many_chantiers", :unprocessable_entity, max: HeroProfile::MAX_CHANTIERS)
        end
        profile.save!
        @member.update!(hero_alerts: ActiveModel::Type::Boolean.new.cast(params[:hero_alerts])) if params.key?(:hero_alerts)
        render json: { heroes: heroes_json }
      end

      private

      def set_member
        @member = Current.user.member
        render_error("not_a_member", :forbidden) unless @member
      end

      def heroes_json
        journey = HeroJourney.new(@member)
        level = journey.level
        {
          level: level&.key&.to_s, next_level: journey.next_level&.key&.to_s,
          months_present: journey.months_present, missions_lived: journey.missions_lived, sown_months: journey.sown_months,
          badges: @member.member_badges.order(:created_at).map { |b| { key: b.key, awarded_at: b.created_at } },
          missions: journey.lived_assignments.map { |a| { id: a.mission_id, title: a.mission.title, status: a.status, end_kind: a.end_kind } },
          thanks_received: @member.thanks_received.count,
          positioning: profile_json(HeroProfile.new(@member))
        }
      end

      def profile_json(profile)
        { path: profile.path, chantiers: profile.chantiers, time: profile.time, duration: profile.duration,
          **HeroProfile::TEXTS.to_h { [ _1.to_sym, profile.text(_1).presence ] },
          complete: profile.complete?, hero_alerts: @member.hero_alerts? }
      end
    end
  end
end
